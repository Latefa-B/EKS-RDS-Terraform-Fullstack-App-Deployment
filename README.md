# Step-by-step Guide to Deploying a Full-Stack Application to EKS with RDS and Terraform
Kubernetes is an open-source platform for automating deployment, scaling, and management of containerized applications. It introduces the Pod as the smallest deployable unit. The Pod encapsulates one or more containers that share the same network, namespace and can access shared storage volumes. This abstraction allows Kubernetes to manage groups of tightly coupled containers as a single logical unit, simplifying communication and coordination. Kubernetes as an orchestration tool for containers, allows them to run reliably, scale up and down, and communicate with each other across many servers, making sure the application is always running and has enough resources.

Previously, we demonstrated how to deploy applications using Docker, Terraform, and core Kubernetes concepts, but also have deployed a basic EKS cluster.This lab is about deploying a full-stack application to your EKS cluster. A full-stack application consists of at least two tiers:
- A frontend/web application (like our Flask app) that users interact with.
- A backend database that stores the application's data.

This comprehensive step-by-step guide walks you through the process of deploying a full-stack application to your EKS cluster. In this project, we will :
- Provision a managed database (AWS RDS for PostgreSQL) using Terraform. This is a common practice for stateful components in the cloud, as AWS handles the database's operational tasks (backups, patching, scaling).
- Deploy our Flask application (from Lab 3, the message board app) to EKS, but instead of using an in-cluster PostgreSQL container, it will connect to the external AWS RDS database.
- Ensure our Flask application's Docker image, which you built and pushed to ECR in Lab 6, is used.
- Expose the Flask application using a Kubernetes LoadBalancer Service, making it accessible from the internet.
The aim of this lab is to learn :  
- How to provision a managed relational database (AWS RDS PostgreSQL) using Terraform.
- How to integrate an external, managed database with a Kubernetes application.
- How to update Kubernetes Deployments to use Docker images from AWS ECR.
- How to Pass database credentials and endpoints securely to Kubernetes Pods using environment variables (similar to ConfigMaps/Secrets).
- How to Deploy a multi-tier application to a production-ready EKS cluster.
- How to Deploy an Application that ties together Docker, Kubernetes, Terraform, and AWS, demonstrating a common architecture for cloud-native applications.

## Prerequisites
- Have successfully completed Automated Docker Builds with CodeBuild and ECR deployment and Deploying EKS with Terraform.
- Have an EKS cluster Running and your kubeconfig should be configured to connect to it.
- Your my-flask-app Docker image should be in your AWS ECR repository.
- Your docker-compose-app folder (containing app.py, requirements.txt, templates/index.html) should be accessible locally.
  
## Step-by-step instructions

### Step 1: Update Terraform Configuration for AWS RDS (Database)
In this project, we will need to add a new set of resources to our Terraform configuration to provision an AWS RDS PostgreSQL database. This will involve defining the database instance itself and updating security group rules to allow our EKS worker nodes (where our Flask app will run) to connect to the database. To complete Step 1 follow the instructions below : 
- Open your eks-cluster-terraform folder (the one containing main.tf, vpc.tf, etc.).
- Create a new file named rds.tf inside this folder. Open rds.tf and paste the following content:
<img width="1016" height="857" alt="1" src="https://github.com/user-attachments/assets/22103bbe-0a05-4b26-a6bb-5b5deaf795dc" />
<img width="635" height="722" alt="2" src="https://github.com/user-attachments/assets/7abb950b-9794-4c4a-a0fa-b8f3e4d600a4" />


### Step 2: Apply Terraform Changes (Provision RDS)
Now we will apply the Terraform configuration to provision the AWS RDS database. This will create the database instance, its subnet group, and the security group rules. This step will also take some time. To complete Step 2 follow the instructions below : 
- Open your command line or terminal. Navigate to your eks-cluster-terraform folder using the command : cd eks-cluster-terraform
- Initialize Terraform  if you added new files) using the command : terraform init
<img width="596" height="283" alt="3" src="https://github.com/user-attachments/assets/882a5945-201d-4613-b6f3-77bd0bfaa814" />

- Plan your infrastructure changes using the command : terraform plan
**Expected output** : Review the plan carefully. You should see resources for the RDS database, DB subnet group, and database security group being added. 
<img width="984" height="856" alt="4" src="https://github.com/user-attachments/assets/ffc2a18b-1efe-47fa-b77a-4caa4c83d52d" />

- Apply your infrastructure changes using the command : terraform apply. Type yes to confirm when prompted.
**Expected output** : Be patient! Creating an RDS instance can take 10-20 minutes. Terraform will provide progress updates.
- Once complete, you will see the rds_endpoint in the output. Note down this rds_endpoint value.
<img width="1050" height="886" alt="5" src="https://github.com/user-attachments/assets/7829393d-d2db-4774-8e03-54a1e380a432" />
<img width="639" height="844" alt="7" src="https://github.com/user-attachments/assets/3170e7ff-5e69-4d78-9c23-5b84adea6e09" />
<img width="699" height="705" alt="8" src="https://github.com/user-attachments/assets/16952734-9c80-4797-b6a9-37b7c1b203bf" />
<img width="1406" height="236" alt="9" src="https://github.com/user-attachments/assets/888159cb-cfac-41ae-ab46-443821aad494" />


**Error** : While running terraform apply command we got an error related to the RDS PostgreSQL instance engine version ! 

**Explanation** : This error means Terraform is trying to create an RDS PostgreSQL instance with engine version 13.11, but AWS RDS does not support that specific minor version anymore (either deprecated or never existed in the current region). 
- RDS doesn’t allow arbitrary patch versions; you can only choose from versions that AWS supports in your region.
- For PostgreSQL, you usually specify the major version (e.g., 13) or a valid minor version that AWS lists.
Solution : Check what versions are available in your region and replace it in your terraform configuration file with the previous one.
**Troubleshooting steps** : 
- Step 1 : Check the database engine versions available in your region 
On your terminal run the command below : aws rds describe-db-engine-versions \
  --engine postgres \
  --query "DBEngineVersions[].EngineVersion"

<img width="680" height="602" alt="10" src="https://github.com/user-attachments/assets/7e2cf3f4-46d9-4734-b43d-0bfaa70fbc11" />


- Step 2 : Pick one version available within your region and replace it in your terraform configuration file with the previous one.
<img width="771" height="545" alt="11" src="https://github.com/user-attachments/assets/6a5b4e70-15e0-4aac-a57a-9d0fd8d8f75f" />

- Step 3 : Run terraform apply to update the changes.
<img width="1240" height="603" alt="12" src="https://github.com/user-attachments/assets/29485eff-f890-42c8-ace5-480ed7c7d391" />


### Step 3: Prepare Flask Application Kubernetes YAML for EKS and RDS
We will now adapt our docker-compose-app's Kubernetes Deployment and Service YAML to run on EKS and connect to our new RDS database. This involves:
- Using the Docker image from ECR.
- Updating environment variables with the RDS endpoint and credentials.
- Defining a LoadBalancer Service to expose our application to the internet.

To complete Step 3 follow the instructions below : 
- Go to your docker-compose-app folder (the one with app.py, requirements.txt, templates/).
Important: Ensure your app.py (the message board app using psycopg2) is in this folder.
- Go to your kubernetes-labs folder. Create a new file named flask-app-eks-deployment-service.yaml. 
- Open flask-app-eks-deployment-service.yaml and paste the following content.
Important : in your yaml file, specify YOUR_AWS_ACCOUNT_ID, YOUR_AWS_REGION, YOUR_RDS_ENDPOINT.
- Save flask-app-eks-deployment-service.yaml.
<img width="743" height="877" alt="13" src="https://github.com/user-attachments/assets/981e9649-f7e5-40b6-b44d-665813ece5ab" />


### Step 4: Deploy Your Full-Stack Application to EKS
Now that your EKS cluster is running and your RDS database is provisioned, you can deploy your Flask application. Kubernetes will pull the Docker image from ECR, create the Pods, and the LoadBalancer Service will provision an AWS ALB to make your application accessible. To complete Step 4 follow the instructions below : 
- Ensure your kubectl is configured to connect to your EKS cluster.
<img width="1442" height="224" alt="14" src="https://github.com/user-attachments/assets/0ed2715b-bdf9-430a-ab42-6817fc726ae6" />

- Open your command line or terminal. Navigate to your kubernetes-labs folder using the command : cd kubernetes-labs
- Deploy the Flask application Deployment and Service using the command : kubectl apply -f flask-app-eks-deployment-service.yaml
**Expected output** : You should see output indicating that the Deployment and Service are created. 

- Monitor the LoadBalancer Service using the command : kubectl get service flask-message-board-service -w
**Expected output** : The EXTERNAL-IP column will initially show <pending>. Wait several minutes (5-10 minutes) for AWS to provision the Load Balancer and for it to become ready. Eventually, you will see a public DNS name appear in the EXTERNAL-IP column.

<img width="1155" height="127" alt="15" src="https://github.com/user-attachments/assets/a069808c-9d90-4c24-b236-26f68f68847b" />

- Before Accessing your application : If you are running your cluster from an AWS EC2 instance, make sure to configure your workstation security groups and VPC NACL to allow inbound and outbound traffic before accessing your full-stack application. For this purpose, we will configure the following security groups and NACL : 

- **Bastion Host Security group** : to allow inbound traffic SSH from our IP address and PostgreSQL on Port 5432 to RDS from all for testing. 
- **EKS worker nodes Security group** : to allow all inbound traffic from the SG itself, this allows worker nodes and pods to communicate.
- **RDS Instance security group** : to allow inbound traffic from the DB port 5432 for PostgreSQL from eks-sg security group, this allows EKS pods to connect to RDS + to allow inbound traffic from bastion EC2-sg.
- **VPC’s NACL** : to allow inbound traffic from the port 5432 for PostgreSQL from 10.244.0.0/16. And allow outbound traffic from port range 1024 - 65535 from 10.244.0.0/16 and outbound traffic from the port 5432 PostgreSQL from 0.0.0.0/0.

- **Configure the Bastion Host Security group** : to allow inbound traffic SSH from our IP address and PostgreSQL on Port 5432 to RDS from all for testing. 
- Go to EC2 Dashboard → Instances → select your EC2 Instance (bastion host) → security → security groups → Inbound rules → Edit inbound rules → add rule → Define settings (Type : SSH, Protocol : TCP, Port Range : 22, Source : My Ip address) → add rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port Range : 5432, Source : 0.0.0.0/0) → save rules.
- Leave Outbound traffic as default (All traffic allowed). 
<img width="1433" height="613" alt="16" src="https://github.com/user-attachments/assets/e8024237-6355-4351-b39f-40aa2e90e657" />

- **Configure the EKS worker nodes Security group** : to allow all inbound traffic from the SG itself, this allows worker nodes and pods to communicate.
- Go to EC2 Dashboard → Instances → select your EC2 Instance (my-k8s-cluster-worker) → security → security groups → Inbound rules → Edit inbound rules → add rule → Define settings (Type : SSH, Protocol : TCP, Port Range : 22, Source : My Ip address) → add rule → Define settings (Type : All traffic, Protocol : TCP, Port Range : All, Source :SG itself) → add rule → Define settings (Type : HTTP, Protocol : TCP, Port Range : 80, Source : All) → save rules.
<img width="1424" height="671" alt="17" src="https://github.com/user-attachments/assets/7ef4c719-895e-41ca-972d-2281f56dd428" />


- **Configure the RDS Instance security group** : to allow inbound traffic from the DB port 5432 for PostgreSQL from the eks sg, this allows EKS pods to connect to RDS + to allow inbound traffic from bastion host sg.
Go to EC2 Dashboard → Instances → select your EC2 Instance (bastion host) → security → security groups → Inbound rules → Edit inbound rules → add rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port Range : 5432, Source : bastion-host-sg) → add rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port Range : 5432, Source : eks-sg) → save rules. 
<img width="1404" height="567" alt="18" src="https://github.com/user-attachments/assets/0e3776e0-512c-46f9-89fd-b296db829a5d" />

- **Configure the VPC’s NACL** : to allow inbound traffic from the port 5432 for PostgreSQL from 10.244.0.0/16. And allow outbound traffic from port range 1024 - 65535 from 10.244.0.0/16 and outbound traffic from the port 5432 PostgreSQL from 0.0.0.0/0.
- Go to VPC Dashboard → Network ACLs → select your Network ACLs → Edit inbound rules → add new rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port : 5432, Source : 10.244.0.0/16) → save rules. 
<img width="1443" height="650" alt="19" src="https://github.com/user-attachments/assets/666e97dc-4abf-4f5d-a0f3-686b33b36c4f" />

- Go to VPC Dashboard → Network ACLs → select your Network ACLs → Edit outbound rules → add new rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port : 1024 - 65535, Source : 10.244.0.0/16) → add new rule → Define settings (Type : PostgreSQL, Protocol : TCP, Port : 1024 - 65535, Source : 0.0.0.0/0) → save rules. 
<img width="1434" height="636" alt="20" src="https://github.com/user-attachments/assets/3ea4c1e5-9557-4ede-a4de-0632e2eae335" />


- Access your full-stack application in the cloud, using the EXTERNAL-IP (DNS name) : Open your web browser and paste the DNS name : http://<EXTERNAL-IP>.
<img width="1078" height="75" alt="21" src="https://github.com/user-attachments/assets/f95ba01c-f4d9-4645-9734-8ac29eaa7222" />


**Error : Database connection failed**
The flask application is not reachable due to database connection failure. relation “messages” does not exist. Line 1 ; SELECT id, content FROM messages ORDER BY id DESC.
<img width="1416" height="246" alt="22" src="https://github.com/user-attachments/assets/a1326e74-2807-4843-868d-f4d47de54a45" />

**Explanation** : This error means that the Flask application was successfully connected to the database, but the required table (messages) has not been created yet. This is the reason why we were not able to reach our application using the DNS Name from the browser. 

**Troubleshooting steps** :
- Step 1 : Connect to the Bastion Host Server using SSH to Access the Database.
- Connect to the Bastion Host Server that was previously created within the same VPC (for testing purposes) using SSH : ssh -i /path/to/your-key.pem ec2-user@<ec2-public-ip>
<img width="897" height="409" alt="23" src="https://github.com/user-attachments/assets/9f3d788b-020c-4ada-944c-d7c2ec067cc3" />

- Step 2 : Install Postgresql and Update the Package Manager.
- Run the commands : sudo apt install postgresql-client && sudo apt update
<img width="913" height="647" alt="24" src="https://github.com/user-attachments/assets/defafa01-b480-4a9a-a8b9-498e8ecc7e11" />
<img width="790" height="227" alt="25" src="https://github.com/user-attachments/assets/4a736a37-b8b6-4fb6-852a-5a9242967c77" />


- Step 3 : Verify the DB Connectivity and Create the Table “messages”
- Run  the command to access the db using the command : psql -h <rds-endpoint> -U <username> -d <database-name>
- Create the Database missing Table manually, run : 
CREATE TABLE messages (
    id SERIAL PRIMARY KEY,
    content TEXT NOT NULL
);


Exit the Database, run : \q

<img width="823" height="191" alt="26" src="https://github.com/user-attachments/assets/f03cee14-1ba7-4046-ac4c-2277e0072b8f" />

### Step  4 : Access the application 
Now that we are done troubleshooting, let’s access it from our web browser using the command : http://<EXTERNAL-IP>.
**Expected output** : You should now see your "Simple Message Board" application!

<img width="1096" height="606" alt="27" src="https://github.com/user-attachments/assets/535a6235-a4e6-4f79-ac01-9ca44045c8f6" />

- Test it : Add some messages. They should be saved to and retrieved from your AWS RDS PostgreSQL database. This confirms your full-stack application is working in the cloud!
<img width="1177" height="646" alt="28" src="https://github.com/user-attachments/assets/9be9e71b-49f6-4bd4-8b9c-84894e4079c8" />



### Step 5 : Clean Up (Extremely Crucial!)
Running an EKS cluster and an RDS database incurs significant costs. It is absolutely critical to destroy all resources created previously when you are finished to avoid ongoing charges. To complete Step 5 follow the instructions below : 

- Delete the application from EKS using the command : kubectl delete -f flask-app-eks-deployment-service.yaml 
**Expected output** : This will delete the Deployment, Pods, and the LoadBalancer Service, which in turn will de-provision the AWS Application Load Balancer.
<img width="745" height="46" alt="29" src="https://github.com/user-attachments/assets/27ce227d-c8ea-4cc5-887e-6789244950d9" />

Verify application resources are gone using the command : kubectl get all -l app=flask-message-board. 
**Expected output** : Should show "No resources found...".
<img width="1067" height="101" alt="30" src="https://github.com/user-attachments/assets/7a2b9dfa-45bd-4ab8-a115-a740a1ace52d" />



- Ensure you are in the correct directory : cd eks-cluster-terraform
- Destroy the RDS database and all associated AWS infrastructure with Terraform using the command : terraform destroy. - Type yes to confirm when prompted.

**Expected output** : Be patient! Destroying an EKS cluster and an RDS database takes a considerable amount of time (15-30+ minutes). Terraform will provide progress updates. Wait for "Destroy complete!" message. This ensures you don't leave resources running and incur costs.
<img width="1398" height="857" alt="31" src="https://github.com/user-attachments/assets/b20bd796-6876-45ee-a717-ff29e7eacb4b" />
<img width="991" height="858" alt="32" src="https://github.com/user-attachments/assets/c8dfee0e-5ea4-4a5a-86de-8e9b00103f8e" />
<img width="1405" height="854" alt="33" src="https://github.com/user-attachments/assets/c29c96f1-d52f-4ec2-976f-c64000f4fee2" />
<img width="877" height="859" alt="34" src="https://github.com/user-attachments/assets/7c21dcf1-93b3-4477-81f4-b86095f823e7" />
<img width="856" height="859" alt="35" src="https://github.com/user-attachments/assets/83e808bc-8fdf-4873-9f55-fc2aa86eac5f" />
<img width="765" height="855" alt="36" src="https://github.com/user-attachments/assets/da60086d-fdb4-4834-ab0c-94ca91a52f27" />
<img width="928" height="849" alt="37" src="https://github.com/user-attachments/assets/22252530-ec00-4dbe-9fc6-c7fb891a9349" />
<img width="1081" height="847" alt="38" src="https://github.com/user-attachments/assets/375867b6-a4f4-4f2d-a644-bd9c7b9c5850" />
<img width="879" height="300" alt="39" src="https://github.com/user-attachments/assets/b5b92430-d64c-4be4-8c42-bcdcda5e3fa7" />


### Summary
This breakdown provides a step-by-step guide to deploy  a Full-Stack Application to EKS 
with RDS and Terraform. By completing this lab, we had an overview on : 
- How to provision a managed relational database (AWS RDS PostgreSQL) using Terraform.
- How to integrate an external, managed database with a Kubernetes application.
- How to update Kubernetes Deployments to use Docker images from AWS ECR.
- How to Pass database credentials and endpoints securely to Kubernetes Pods using environment variables (similar to ConfigMaps/Secrets).
- How to Deploy a multi-tier application to a production-ready EKS cluster.

By deploying a full-stack application on Amazon EKS integrated with an RDS database, using Terraform to automate the entire infrastructure provisioning process. This lab demonstrated how to design and deploy a cloud-native architecture that combines scalable Kubernetes workloads with a managed relational database service for persistent data storage. But also, how to Deploy an Application that ties together Docker, Kubernetes, Terraform, and AWS, demonstrating a common architecture for cloud-native applications.

By leveraging Terraform, we ensured reproducibility and consistency in creating resources such as VPCs, subnets, security groups, EKS clusters, and RDS instances. The deployment also reinforced key DevOps principles, including infrastructure automation, modular configuration with infrastructure as code tool, and secure networking between application and database layers.
